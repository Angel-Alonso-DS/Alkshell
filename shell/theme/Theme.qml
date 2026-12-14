pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

// Visual constants, palette, font and profile values (FR-PROF-01..03, FR-CONF-19).
// Shadows must be drawn with Rectangle, never MultiEffect (it draws nothing with the
// software renderer). Sizes are fixed by the approved design; only the palette, font and
// profile are configurable.
Singleton {
    id: root

    // ---- Palette: defaults overridden key by key by theme.colors.
    readonly property var defaultColors: ({
            background: "#0A131D",
            border: "#68DDDD",
            accent: "#68DDDD",
            foreground: "#DBF7F5",
            hoverBackground: "#16283A",
            hoverForeground: "#CDEDEB",
            tooltipBorder: "#6E8A86",
            toneA: "#0A131D",
            toneB: "#122131",
            toneC: "#1C2D3E",
            toneAccent: "#68DDDD",
            toneAccentText: "#0A131D",
            warning: "#E8B860",
            critical: "#E67373",
            charging: "#6EE7A8"
        })
    readonly property var colors: Object.assign({}, root.defaultColors, Config.effective.theme.colors)

    readonly property color background: root.colors.background
    readonly property color border: root.colors.border
    readonly property color accent: root.colors.accent
    readonly property color foreground: root.colors.foreground
    readonly property color hoverBackground: root.colors.hoverBackground
    readonly property color hoverForeground: root.colors.hoverForeground
    readonly property color tooltipBorder: root.colors.tooltipBorder
    readonly property color warning: root.colors.warning
    readonly property color critical: root.colors.critical
    readonly property color charging: root.colors.charging

    // Alpha applied when the bar paints the border and the hover text (design values).
    readonly property real borderAlpha: 0.6
    readonly property real hoverForegroundAlpha: 0.75

    // Text of a hovered block.
    readonly property color hoverText: Qt.rgba(root.hoverForeground.r, root.hoverForeground.g, root.hoverForeground.b, root.hoverForegroundAlpha)

    // Block colour for a tone id ("a", "b", "c", "accent", "none"); unknown ids fall back to "a".
    function tone(id: string): color {
        if (id === "none")
            return "transparent";
        return root.colors["tone" + id.charAt(0).toUpperCase() + id.slice(1)] || root.colors.toneA;
    }

    // Text colour on a block of that tone: dark on the light accent, the usual foreground elsewhere.
    function toneText(id: string): color {
        return id === "accent" ? root.colors.toneAccentText : root.foreground;
    }

    // ---- Fixed geometry (px).
    readonly property int borderWidth: 1
    readonly property int cornerRadius: 12
    readonly property int hoverRadius: 16
    readonly property int paddingTop: 6
    readonly property int paddingSide: 4
    readonly property int paddingBottom: 6
    readonly property int sideMargin: 4
    // Tooltip (reference style.css 2de2864: border 2px main-br, radius 10px, padding 0 6px).
    readonly property int tooltipBorderWidth: 2
    readonly property int tooltipRadius: 10
    readonly property int tooltipPaddingX: 6

    // ---- Font.
    readonly property string fontFamily: Config.effective.theme.font.family
    readonly property int fontSize: Config.effective.theme.font.size
    readonly property bool fontBold: true
    // Larger sizes scale with the base size (design: 20 and 22 at 16).
    readonly property int activeWorkspaceSize: Math.round(root.fontSize * 20 / 16)
    readonly property int logoSize: Math.round(root.fontSize * 20 / 16)
    readonly property int dividerSize: Math.round(root.fontSize * 22 / 16)

    // ---- Profile: bundled JSON (PROVISIONAL values pending user approval, except `transparency`), with the matching keys of `overrides` on top (FR-PROF-03).
    readonly property var profileValues: {
        const text = _profileFile.text();
        try {
            return JSON.parse(text);
        } catch (e) {
            return root._fallbackProfile;
        }
    }
    readonly property var _fallbackProfile: ({
            animations: { enabled: true, intensity: 0.5, durationScale: 1 },
            transparency: 0.2,
            shadows: { enabled: false }
        })
    readonly property var effectiveProfile: {
        const o = Config.effective.overrides;
        const p = root.profileValues;
        return {
            animations: Object.assign({}, p.animations, o.animations || {}),
            transparency: o.transparency !== undefined ? o.transparency : p.transparency,
            shadows: Object.assign({}, p.shadows, o.shadows || {})
        };
    }
    readonly property real transparency: root.effectiveProfile.transparency
    // Opacity of the bar background.
    readonly property real barOpacity: 1 - root.transparency

    FileView {
        id: _profileFile

        // Re-evaluates when the profile changes (profile.set), without a restart (FR-PROF-02).
        path: Quickshell.shellPath("theme/profiles/" + Config.profile + ".json")
        blockLoading: true
        printErrors: false
        onLoadFailed: error => Log.error("theme", "profile " + Config.profile + " cannot be read (error " + error + "); using built-in values")
    }

    // Text only used to read the family Qt resolves for the configured one (Text.fontInfo,
    // QtQuick FontInfo since Qt 6.9).
    Text {
        id: _fontProbe

        visible: false
        text: "\uE0B6"
        textFormat: Text.PlainText
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
    }

    // Family Qt actually uses for the configured one.
    readonly property string resolvedFont: _fontProbe.fontInfo.family

    // FR-CONF-19: the shell does not install the font; warn when the resolved family differs.
    function checkFont(): void {
        const wanted = root.fontFamily;
        const resolved = root.resolvedFont;
        if (resolved !== wanted)
            Log.warn("theme", "configured font \"" + wanted + "\" resolved to \"" + resolved + "\"");
        else
            Log.info("theme", "configured font \"" + wanted + "\" resolved to \"" + resolved + "\"");
    }
}
