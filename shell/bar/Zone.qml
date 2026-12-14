pragma ComponentBehavior: Bound

import QtQuick
import "../core/Groups.js" as Groups

// A bar zone: blocks in groups, with the dividers of the reference bar (FR-BAR-05). A group opens
// with U+E0B6 (or ▒▓ after a "fade-in") and closes with U+E0B4 (or ▓▒ before a "fade-out").
// Between neighbours it is U+E0B6, or U+E0B4 in a group opened with ▒▓. A block with tone "none"
// has no dividers and belongs to no group. Blocks that are not shown drop out.
Item {
    id: root

    // Module ids and the marks of core/Groups.js.
    required property var ids
    required property string screenName
    // Whether the bar is shown, passed on to the blocks.
    property bool barVisible: true
    // The bar's tooltip, passed on to the blocks.
    property var tooltip: null

    // Blocks in order, for the tests.
    function blocks(): var {
        const out = [];
        for (let i = 0; i < repeater.count; i++)
            out.push(repeater.itemAt(i));
        return out;
    }

    implicitWidth: row.implicitWidth
    implicitHeight: parent ? parent.height : 0

    // Tells each shown block how to open and whether it closes its group.
    function refresh(): void {
        const shown = root.blocks().filter(b => b && b.shown);
        let previous = null;
        let fadedIn = false;
        for (let i = 0; i < shown.length; i++) {
            const block = shown[i];
            const flat = block.tone === "none";
            const starts = previous === null || previous.tone === "none" || previous.fadeOut || block.fadeIn;
            if (starts)
                fadedIn = block.fadeIn;
            block.opening = flat ? "" : starts ? (block.fadeIn ? "fade" : "cap") : fadedIn ? "after" : "before";
            block.prevTone = !starts && !flat ? previous.tone : "";
            const next = i + 1 < shown.length ? shown[i + 1] : null;
            const ends = next === null || next.tone === "none" || next.fadeIn || block.fadeOut;
            block.closing = flat || !ends ? "" : block.fadeOut ? "fade" : "cap";
            previous = block;
        }
    }

    Row {
        id: row

        height: root.height

        Repeater {
            id: repeater

            model: Groups.parse(root.ids)
            onItemAdded: root.refresh()
            onItemRemoved: root.refresh()

            delegate: Block {
                required property var modelData

                moduleId: modelData.id
                fadeIn: modelData.fadeIn
                fadeOut: modelData.fadeOut
                screenName: root.screenName
                tooltip: root.tooltip
                barVisible: root.barVisible
                onShownChanged: root.refresh()
                onToneChanged: root.refresh()
            }
        }
    }
}
