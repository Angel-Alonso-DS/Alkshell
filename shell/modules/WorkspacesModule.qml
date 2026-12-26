import QtQuick
import "../services"
import "../theme"
import "Format.js" as Format

// Workspaces of the bar's monitor, ordered by id (FR-BAR-02, FR-BAR-04). Only the ones that
// exist in Hyprland are shown, and nothing until the adapter is ready. A click asks the adapter to focus the workspace (FR-BAR-09: no
// IPC of its own, Hyprland already has a shortcut for it).
Item {
    id: root

    readonly property string defaultTone: "a"
    // Set by the bar: connector of its screen.
    property string monitorName: ""

    readonly property var shown: Workspaces.forMonitor(root.monitorName)
    readonly property bool available: Workspaces.ready && root.shown.length > 0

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
                height: parent.height

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.hoverRadius
                    color: hover.hovered ? Theme.hoverBackground : "transparent"
                }

                Text {
                    id: label

                    anchors.centerIn: parent
                    text: button.look.glyph
                    textFormat: Text.PlainText
                    color: {
                        // The focused one keeps the accent when hovered, as in style.css.
                        if (button.look.state === "focused")
                            return Theme.accent;
                        return hover.hovered ? Theme.hoverText : Theme.foreground;
                    }
                    font.family: Theme.fontFamily
                    font.pixelSize: button.look.state === "focused" ? Theme.activeWorkspaceSize : Theme.fontSize
                    font.bold: Theme.fontBold
                }

                HoverHandler {
                    id: hover
                }

                TapHandler {
                    onTapped: Workspaces.focus(button.modelData.id)
                }
            }
        }
    }
}
