pragma ComponentBehavior: Bound

import QtQuick
import "../services"
import "../theme"

// Power popout (FR-MENU-13): the policies the system offers, the active one marked (FR-POL-04),
// chosen with the keyboard or a click and applied through the adapter (FR-POL-03). The list and
// the mark follow the adapter, so a change made outside the shell shows up here.
Item {
    id: root

    readonly property string title: "Power"
    // Keyboard cursor: an index into `policies`; -1 follows the active policy until it is moved.
    property int cursor: -1
    readonly property var policies: PowerProfiles.policies
    readonly property string active: PowerProfiles.policy
    readonly property int selected: {
        if (root.cursor >= 0 && root.cursor < root.policies.length)
            return root.cursor;
        return root.policies.indexOf(root.active);
    }

    readonly property var labels: ({
            "power-saver": "Power saver",
            "normal": "Normal",
            "performance": "Performance"
        })

    implicitHeight: root.policies.length > 0 ? column.implicitHeight : emptyText.implicitHeight + 8

    // Keys (FR-MENU-03): up/left and down/right move the cursor, Enter applies it.
    function handleKey(name: string): void {
        if (name === "Up" || name === "Left")
            root.move(-1);
        else if (name === "Down" || name === "Right")
            root.move(1);
        else if (name === "Return" || name === "Enter")
            root.activateSelected();
    }

    // Moves the keyboard cursor, without wrapping.
    function move(delta: int): void {
        if (root.policies.length === 0)
            return;
        const from = root.selected < 0 ? 0 : root.selected;
        root.cursor = Math.max(0, Math.min(root.policies.length - 1, from + delta));
    }

    // Applies the policy under the cursor.
    function activateSelected(): void {
        if (root.selected >= 0)
            PowerProfiles.set(root.policies[root.selected]);
    }

    // Rows as shown, for the tests.
    function describe(): var {
        return root.policies.map((policy, i) => ({ policy: policy, label: root.labels[policy], active: policy === root.active, selected: i === root.selected }));
    }

    Text {
        id: emptyText

        visible: root.policies.length === 0
        text: "Power state not available yet"
        textFormat: Text.PlainText
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: Theme.fontBold
    }

    Column {
        id: column

        width: parent.width
        spacing: 2

        Repeater {
            model: root.policies

            delegate: Rectangle {
                id: row

                required property string modelData
                required property int index
                readonly property bool isActive: row.modelData === root.active

                width: column.width
                height: 32
                radius: 6
                color: row.index === root.selected || hover.hovered ? Theme.hoverBackground : "transparent"

                Text {
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.labels[row.modelData]
                    textFormat: Text.PlainText
                    color: row.isActive ? Theme.accent : Theme.foreground
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    font.bold: Theme.fontBold
                }

                // The active policy's mark.
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.isActive
                    text: ""
                    textFormat: Text.PlainText
                    color: Theme.accent
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    font.bold: Theme.fontBold
                }

                HoverHandler {
                    id: hover
                }

                TapHandler {
                    onTapped: {
                        root.cursor = row.index;
                        PowerProfiles.set(row.modelData);
                    }
                }
            }
        }
    }
}
