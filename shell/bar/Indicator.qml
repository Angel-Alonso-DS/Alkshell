import QtQuick
import "../core"
import "../theme"

// FR-CONF-07: configuration and module problems, shown to the right of the right zone as a group
// of its own (tone a, simplified divider rule): U+F071 and the count, critical when any entry is
// an error and warning otherwise. Hidden when there are none. No click or tooltip until M0.
// The source is the same list as `shell errors` (Problems).
Item {
    id: root

    readonly property bool shown: Problems.count > 0
    readonly property string tone: "a"
    readonly property color accent: Problems.hasError ? Theme.critical : Theme.warning
    // For the tests (through shell status).
    readonly property var severity: ({ visible: root.shown, count: Problems.count, level: Problems.hasError ? "critical" : "warning" })

    visible: root.shown
    implicitWidth: root.shown ? row.implicitWidth : 0
    implicitHeight: parent ? parent.height : 0

    Row {
        id: row

        height: root.height

        Text {
            height: row.height
            verticalAlignment: Text.AlignVCenter
            text: ""
            textFormat: Text.PlainText
            color: Theme.tone(root.tone)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.dividerSize
            font.bold: Theme.fontBold
        }

        Rectangle {
            width: label.implicitWidth + 16
            height: row.height
            color: Theme.tone(root.tone)

            Text {
                id: label

                anchors.centerIn: parent
                text: " " + Problems.count
                textFormat: Text.PlainText
                color: root.accent
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize
                font.bold: Theme.fontBold
            }
        }

        Text {
            height: row.height
            verticalAlignment: Text.AlignVCenter
            text: ""
            textFormat: Text.PlainText
            color: Theme.tone(root.tone)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.dividerSize
            font.bold: Theme.fontBold
        }
    }
}
