pragma ComponentBehavior: Bound

import QtQuick
import "../theme"

// A bar zone: a group of blocks with its dividers (N2 simplified rule). Opens with U+E0B6
// (first block's tone), U+E0B4 between neighbours, and closes with U+E0B4 (last block's tone).
// Blocks that are not shown (module failed, unavailable) drop out of the group.
Item {
    id: root

    required property var ids
    required property string screenName
    // Whether the bar is shown, passed on to the blocks.
    property bool barVisible: true
    // The bar's tooltip, passed on to the blocks.
    property var tooltip: null
    // Tone of the last shown block; "" while the zone is empty.
    property string lastTone: ""
    // Closing divider (read by the tests).
    readonly property string closingGlyph: root.lastTone !== "" ? "\uE0B4" : ""
    readonly property color closingColor: Theme.tone(root.lastTone)

    // Blocks in order, for the tests.
    function blocks(): var {
        const out = [];
        for (let i = 0; i < repeater.count; i++)
            out.push(repeater.itemAt(i));
        return out;
    }

    implicitWidth: row.implicitWidth
    implicitHeight: parent ? parent.height : 0

    // Recomputes each block's previous neighbour and the closing divider.
    function refresh(): void {
        let prev = "";
        for (let i = 0; i < repeater.count; i++) {
            const block = repeater.itemAt(i);
            if (!block || !block.shown)
                continue;
            block.prevTone = prev;
            prev = block.tone;
        }
        root.lastTone = prev;
    }

    Row {
        id: row

        height: root.height

        Repeater {
            id: repeater

            model: root.ids
            onItemAdded: root.refresh()
            onItemRemoved: root.refresh()

            delegate: Block {
                required property string modelData

                moduleId: modelData
                screenName: root.screenName
                tooltip: root.tooltip
                barVisible: root.barVisible
                onShownChanged: root.refresh()
                onToneChanged: root.refresh()
            }
        }

        Text {
            visible: root.lastTone !== ""
            height: row.height
            verticalAlignment: Text.AlignVCenter
            text: ""
            textFormat: Text.PlainText
            color: Theme.tone(root.lastTone)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.dividerSize
            font.bold: Theme.fontBold
        }
    }
}
