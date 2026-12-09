import QtQuick
import Quickshell.Hyprland
import "../core"
import "../theme"
import "Format.js" as Format

// Workspaces of the bar's monitor, ordered by id (FR-BAR-02, FR-BAR-04). Only the ones that
// exist in Hyprland are shown. A click focuses the workspace (FR-BAR-09: no IPC of its own,
// Hyprland already has a shortcut for it).
Item {
    id: root

    readonly property string defaultTone: "a"
    // Set by the bar: connector of its screen.
    property string monitorName: ""

    readonly property var shown: Format.workspacesOf(Hyprland.workspaces.values, root.monitorName)
    readonly property bool available: root.shown.length > 0

    implicitWidth: row.implicitWidth

    Row {
        id: row

        height: parent.height

        Repeater {
            model: root.shown

            delegate: Item {
                id: button

                required property var modelData
                readonly property var look: Format.workspaceLook(button.modelData)

                width: label.implicitWidth + 20
                height: row.height

                Rectangle {
                    anchors.fill: parent
                    color: hover.hovered ? Theme.hoverBackground : "transparent"
                }

                Text {
                    id: label

                    anchors.centerIn: parent
                    text: button.look.glyph
                    textFormat: Text.PlainText
                    color: {
                        if (hover.hovered)
                            return Qt.rgba(Theme.hoverForeground.r, Theme.hoverForeground.g, Theme.hoverForeground.b, Theme.hoverForegroundAlpha);
                        return button.look.state === "focused" ? Theme.accent : Theme.foreground;
                    }
                    font.family: Theme.fontFamily
                    font.pixelSize: button.look.state === "focused" ? Theme.activeWorkspaceSize : Theme.fontSize
                    font.bold: Theme.fontBold
                }

                HoverHandler {
                    id: hover
                }

                TapHandler {
                    onTapped: {
                        const expression = Format.focusExpression(button.modelData.id);
                        if (expression === null)
                            return;
                        Exec.hyprDispatch([expression], null);
                    }
                }
            }
        }
    }
}
